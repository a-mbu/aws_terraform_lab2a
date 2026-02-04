test_aws_resource(){
    cmd=$1
    filter=$2 #"vpce-" or "i-"
    HEADING=$3
    if [[ "$cmd" == "" || "$filter" == "" ]]; then return 0; fi
    echo "================================="
    echo $HEADING
    echo "================================="
    #cat output.txt | awk -F" "  '/i-/ {gsub(/^"/,"",$3);gsub(/"$/,"",$3);print $1,$3}' | \
    cat output.txt | awk -v pat="$filter" -F" "  '$3 ~ pat {gsub(/^"/,"",$3);gsub(/"$/,"",$3);print $1,$3}' | \
    while read -r col1 col2; do
        echo "resource($col1)"
        printf -v run_cmd "$cmd" $col2
        echo "$run_cmd"
        echo ""
        eval "$run_cmd"
    done
}

aws_cli_no_input(){
    HEADING=$2
    cmd=$1
    if [[ "$cmd" == "" ]]; then return 0; fi
    echo "================================="
    echo $HEADING
    echo "================================="
    eval "$cmd"
}

aws_cli_input(){
    cmd=$1
    input=$2
    HEADING=$3
    if [[ "$cmd" == "" ]]; then return 0; fi
    printf -v run_cmd "cmd" $input
    echo "$run_cmd"
    eval "$run_cmd"
}

command='aws ec2 describe-instances --instance-ids %s --query "Reservations[].Instances[].PublicIpAddress"'
test_aws_resource "$command" "i-" "EC2 Instance with public ips test"

command='aws ec2 describe-vpc-endpoints --filters "Name=vpc-id,Values=%s" --query "VpcEndpoints[].ServiceName"'
test_aws_resource "$command" "vpc-" "All existing vpce services"

command='aws ssm describe-instance-information --query "InstanceInformationList[].InstanceId'
aws_cli_no_input "$command" "Proof Session Manager path works (no ssh)"

#### To be run in ec2 instance #### +
command='aws ssm get-paramters --name %s'
input="/lab/db/endpoint"
aws_cli_input "$command" $input "Proof config store contains paramters"

input="chewbacca"
command="aws secretsmanager get-secret-value --secret-id %s"
aws_cli_input "$command" $input "Proof secret store contains secret"
#### to be run in ec2 instance #### -

input="/aws/ec2/chewbacca-rds-app"
command="aws logs describe-log-streams --log-group-name %s"
aws_cli_input "$command" $input
